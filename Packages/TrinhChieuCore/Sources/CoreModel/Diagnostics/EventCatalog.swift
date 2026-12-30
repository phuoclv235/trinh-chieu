import Foundation

/// Nghĩa của một mã sự kiện: mức, câu tiếng Việt và tiếng Anh, việc nên làm (TR.9 mục 3.2).
public struct EventDefinition: Sendable, Hashable {
    public let code: EventCode
    public let severity: EventSeverity
    /// Câu thường ngày, người trực đọc là hiểu.
    public let vietnamese: String
    public let english: String
    /// Việc nên làm; rỗng khi không cần làm gì (sự kiện "tin").
    public let actionVietnamese: String
    public let actionEnglish: String

    public init(
        _ code: EventCode, _ severity: EventSeverity, vi: String, en: String, actionVi: String = "",
        actionEn: String = ""
    ) {
        self.code = code
        self.severity = severity
        vietnamese = vi
        english = en
        actionVietnamese = actionVi
        actionEnglish = actionEn
    }

    public func text(english: Bool) -> String { english ? self.english : vietnamese }
    public func action(english: Bool) -> String { english ? actionEnglish : actionVietnamese }
}

extension EventCode {
    // diag: chẩn đoán, sức khoẻ máy.
    /// Người trực bấm Đánh dấu lúc này.
    public static let diagMark = EventCode(.diag, 1)
    /// Luồng chính nghẽn ngắn (`hitch`).
    public static let diagHitch = EventCode(.diag, 10)
    /// Luồng chính nghẽn từ 2 giây (`stall`).
    public static let diagStall = EventCode(.diag, 11)
    /// Lần chạy trước không thoát sạch.
    public static let diagUncleanExit = EventCode(.diag, 12)
    /// Bộ nhớ tăng đều (``MemoryTrendDetector``), `value` là MB mỗi phút.
    public static let diagMemoryGrowth = EventCode(.diag, 20)
    /// Bộ nhớ của app vượt phần lớn bộ nhớ máy, `value` là phần trăm.
    public static let diagMemoryHigh = EventCode(.diag, 21)
    /// Đĩa của ổ thư viện hay ổ ghi hình gần đầy, `value` là GB còn trống.
    public static let diagDiskLow = EventCode(.diag, 22)
    /// Máy nóng, macOS hạ xung.
    public static let diagThermal = EventCode(.diag, 23)
    /// Gói chẩn đoán đã che dữ liệu nhạy cảm, `count` là số chỗ che.
    public static let diagRedacted = EventCode(.diag, 30)
    /// Đọc sổ sự kiện bỏ qua dòng hỏng, `count` là số dòng.
    public static let diagJournalSkipped = EventCode(.diag, 40)
    /// Sổ sự kiện chạm trần trong lần chạy, bỏ bớt sự kiện "tin".
    public static let diagJournalCapped = EventCode(.diag, 41)

    // render: khung hình.
    /// Một đầu ra rớt khung, `count` là số khung rớt trong một phút.
    public static let renderDroppedFrames = EventCode(.render, 1)
    /// Một đầu ra đứng khung quá 500 ms (`renderStall`).
    public static let renderStall = EventCode(.render, 2)
    /// Đầu ra bề mặt (ghi hình, camera ảo, Hình chia sẻ) bỏ nhịp từ 1 giây vì bên nhận chậm, `count` là số nhịp đã bỏ.
    public static let renderSurfaceBackpressure = EventCode(.render, 3)
    /// Đầu ra bề mặt giao khung lại sau đợt bỏ nhịp, `duration` là thời lượng đợt, `count` là số nhịp đã bỏ.
    public static let renderSurfaceRecovered = EventCode(.render, 4)

    // output: màn.
    public static let outputDisplayLost = EventCode(.output, 1)
    public static let outputDisplayBack = EventCode(.output, 2)
    public static let outputDisplayFlapping = EventCode(.output, 3)

    // audio: thiết bị âm thanh.
    public static let audioOutputLost = EventCode(.audio, 1)
    public static let audioOutputBack = EventCode(.audio, 2)
    public static let audioOutputFlapping = EventCode(.audio, 3)
    /// Core Audio báo lỗi khi mở thiết bị, `status` là `OSStatus`.
    public static let audioOpenFailed = EventCode(.audio, 10)
    public static let audioInputLost = EventCode(.audio, 20)
    public static let audioInputBack = EventCode(.audio, 21)
    public static let audioInputFlapping = EventCode(.audio, 22)

    // input: camera, nguồn bắt hình.
    public static let inputCameraLost = EventCode(.input, 1)
    public static let inputCameraBack = EventCode(.input, 2)
    public static let inputCameraFlapping = EventCode(.input, 3)

    // media: tệp media.
    /// Tệp nhạc hay video không đọc được (hỏng, thiếu), `status` là mã lỗi.
    public static let mediaUnreadable = EventCode(.media, 1)
    /// Clip không phát vì thiết bị âm thanh đã chọn đang vắng (sự cố 15/12).
    public static let mediaNoAudioDevice = EventCode(.media, 2)

    // lib: thư viện.
    public static let libDriveMissing = EventCode(.lib, 1)
    public static let libDriveBack = EventCode(.lib, 2)
    public static let libDriveFlapping = EventCode(.lib, 3)
    /// Bỏ qua một tệp hỏng khi đọc thư viện, `count` là số tệp.
    public static let libFileSkipped = EventCode(.lib, 10)

    // app: mạng.
    public static let appNetworkLost = EventCode(.app, 10)
    public static let appNetworkBack = EventCode(.app, 11)
    public static let appNetworkFlapping = EventCode(.app, 12)

    // remote: web nội bộ, điều khiển ngoài.
    /// Máy chủ web nội bộ (remote web, trang phụ đề) tự tắt.
    public static let remoteServerStopped = EventCode(.remote, 1)
    public static let remoteServerBack = EventCode(.remote, 2)
    public static let remoteMIDILost = EventCode(.remote, 10)
    public static let remoteMIDIBack = EventCode(.remote, 11)
    public static let remoteMIDIFlapping = EventCode(.remote, 12)

    // audience: trang hội chúng.
    public static let audienceStopped = EventCode(.audience, 1)

    // zoom: Cầu nối.
    public static let zoomBridgeRestarted = EventCode(.zoom, 1)
    public static let zoomBridgeFlapping = EventCode(.zoom, 2)
    /// Cầu nối Zoom dừng, chưa chạy lại được.
    public static let zoomBridgeLost = EventCode(.zoom, 3)
    /// Phòng Zoom không nhận tiếng gửi: ghi lúc bắt đầu mỗi đợt (Cầu nối đang gắn lại micro ảo hay đã hỏng).
    public static let zoomAudioStalled = EventCode(.zoom, 10)

    // light: dây USB-DMX.
    public static let lightCableLost = EventCode(.light, 1)
    public static let lightCableBack = EventCode(.light, 2)
    public static let lightCableFlapping = EventCode(.light, 3)

    // node: máy con.
    public static let nodeLost = EventCode(.node, 1)
    public static let nodeBack = EventCode(.node, 2)
    public static let nodeFlapping = EventCode(.node, 3)

    // agent: Kết nối Claude.
    /// Kết nối Claude bị đóng vì quá trần số kết nối.
    public static let agentConnectionRefused = EventCode(.agent, 1)
}

/// Bảng mã sự kiện (TR.9 mục 3.2): nguồn duy nhất của nghĩa từng mã.
///
/// `docs/ma-su-kien.md` sinh từ bảng này (``markdown()``); test `EventJournalTests` đỏ khi tệp lệch bảng. Thêm mã
/// mới: thêm hằng ở ``EventCode``, thêm dòng ở ``definitions``, rồi chạy `scripts/ma-su-kien.sh --sync`. Không đổi
/// nghĩa hay xoá mã đã phát hành: sổ cũ vẫn mang mã đó.
public enum EventCatalog {
    public static let definitions: [EventDefinition] = [
        .init(
            .diagMark, .info, vi: "Người trực đánh dấu lúc này", en: "Operator marked this moment",
            actionVi: "Sau buổi, xem các sự kiện quanh mốc này.",
            actionEn: "After the service, check events around this mark."),
        .init(
            .diagHitch, .warning, vi: "Màn điều khiển khựng ngắn", en: "Control screen hitched briefly",
            actionVi: "Không cần làm gì nếu chỉ thỉnh thoảng; lặp nhiều thì gửi gói chẩn đoán.",
            actionEn: "Nothing to do if rare; if frequent, send a diagnostics bundle."),
        .init(
            .diagStall, .error, vi: "Màn điều khiển đứng từ 2 giây", en: "Control screen froze for 2 seconds or more",
            actionVi: "Gửi gói chẩn đoán, kèm giờ xảy ra.",
            actionEn: "Send a diagnostics bundle with the time it happened."),
        .init(
            .diagUncleanExit, .error, vi: "Lần chạy trước không thoát sạch", en: "Last run did not quit cleanly",
            actionVi: "Kiểm lại đầu ra và chương trình, rồi gửi gói chẩn đoán.",
            actionEn: "Check outputs and the service plan, then send a diagnostics bundle."),
        .init(
            .diagMemoryGrowth, .warning, vi: "Bộ nhớ đang tăng đều", en: "Memory use keeps growing",
            actionVi: "Sau buổi, thoát và mở lại app; gửi gói chẩn đoán.",
            actionEn: "After the service, quit and reopen the app; send a diagnostics bundle."),
        .init(
            .diagMemoryHigh, .error, vi: "App dùng gần hết bộ nhớ máy", en: "App is using most of the machine's memory",
            actionVi: "Đóng app khác không cần; giữa hai mục, thoát và mở lại app.",
            actionEn: "Close unneeded apps; between items, quit and reopen the app."),
        .init(
            .diagDiskLow, .warning, vi: "Ổ gần đầy", en: "Drive is almost full",
            actionVi: "Dọn bớt tệp hay chọn ổ khác cho thư viện, bản ghi hình.",
            actionEn: "Free up space or choose another drive for the library and recordings."),
        .init(
            .diagThermal, .warning, vi: "Máy nóng, macOS đang hạ tốc độ",
            en: "Machine is hot and macOS is slowing it down",
            actionVi: "Cho máy thoáng khí, tắt việc nền không cần.",
            actionEn: "Improve airflow and stop unneeded background work."),
        .init(
            .diagRedacted, .info, vi: "Gói chẩn đoán đã che dữ liệu nhạy cảm",
            en: "Diagnostics bundle masked sensitive data"),
        .init(
            .diagJournalSkipped, .info, vi: "Sổ sự kiện có dòng hỏng, đã bỏ qua",
            en: "Event journal had damaged lines; they were skipped"),
        .init(
            .diagJournalCapped, .warning, vi: "Sổ sự kiện đầy trong lần chạy này, bỏ bớt tin thường",
            en: "Event journal is full for this run; routine entries were dropped",
            actionVi: "Có thiết bị đang báo liên tục: xem Bảng Tình trạng.",
            actionEn: "A device keeps reporting: check the Status Board."),

        .init(
            .renderDroppedFrames, .warning, vi: "Một đầu ra rớt khung hình", en: "An output dropped frames",
            actionVi: "Tắt bớt nguồn vào, hiệu ứng không cần; lặp lại thì gửi gói chẩn đoán.",
            actionEn: "Turn off unneeded inputs and effects; if it repeats, send a diagnostics bundle."),
        .init(
            .renderStall, .error, vi: "Một đầu ra đứng khung", en: "An output froze on a frame",
            actionVi: "Đầu ra giữ khung cuối; bấm lại trang, lặp lại thì gửi gói chẩn đoán.",
            actionEn: "The output keeps its last frame; take the slide again, and send a bundle if it repeats."),
        .init(
            .renderSurfaceBackpressure, .warning,
            vi: "Ghi hình, gửi Zoom hay Hình chia sẻ đang bỏ khung: bên nhận chậm",
            en: "Recording, Zoom send or shared output is dropping frames: the receiver is slow",
            actionVi: "Đầu ra màn không ảnh hưởng. Kiểm ổ ghi còn trống và tải máy; lặp lại thì gửi gói chẩn đoán.",
            actionEn:
                "Screen outputs are unaffected. Check recording disk space and machine load; send a bundle if it repeats."
        ),
        .init(
            .renderSurfaceRecovered, .info, vi: "Ghi hình, gửi Zoom hay Hình chia sẻ giao khung lại",
            en: "Recording, Zoom send or shared output is delivering frames again"),

        .init(
            .outputDisplayLost, .error, vi: "Màn của một đầu ra bị rút hoặc rớt",
            en: "A display used by an output was unplugged or dropped",
            actionVi: "Kiểm dây HDMI, bộ chia và nguồn của màn; cắm lại là Hệ thống tự gắn đúng vai.",
            actionEn: "Check the HDMI cable, splitter and display power; plug it back and it reattaches to its role."),
        .init(
            .outputDisplayBack, .info, vi: "Màn đã có lại, đã gắn lại đúng vai",
            en: "Display is back and reattached to its role"),
        .init(
            .outputDisplayFlapping, .error, vi: "Màn chập chờn: rớt rồi có lại nhiều lần",
            en: "Display is flapping: dropped and came back several times",
            actionVi: "Thay dây hay cổng bộ chia; Hệ thống đang chờ màn đứng yên mới gắn lại.",
            actionEn: "Replace the cable or splitter port; the system waits for a steady signal before reattaching."),

        .init(
            .audioOutputLost, .error, vi: "Thiết bị âm thanh đã chọn đang vắng", en: "Selected audio device is missing",
            actionVi: "Kiểm dây USB của bàn trộn và cổng bộ chia; cắm lại là chạy tiếp.",
            actionEn: "Check the mixer's USB cable and hub port; plug it back to continue."),
        .init(.audioOutputBack, .info, vi: "Thiết bị âm thanh đã có lại", en: "Audio device is back"),
        .init(
            .audioOutputFlapping, .error, vi: "Thiết bị âm thanh chập chờn", en: "Audio device is flapping",
            actionVi: "Cắm thẳng vào máy, không qua bộ chia; tiếng đang tạm im cho tới khi đứng yên.",
            actionEn: "Plug it directly into the Mac, not a hub; audio stays muted until it is steady."),
        .init(
            .audioOpenFailed, .error, vi: "Không mở được thiết bị âm thanh", en: "Could not open the audio device",
            actionVi: "Mở Cài đặt › Âm thanh chọn lại thiết bị; vẫn lỗi thì rút cắm lại.",
            actionEn: "Pick the device again in Settings › Audio; if it still fails, replug it."),
        .init(
            .audioInputLost, .warning, vi: "Nguồn tiếng vào đang vắng", en: "Audio input is missing",
            actionVi: "Kiểm dây của nguồn tiếng phiên dịch, tiếng gửi Zoom.",
            actionEn: "Check the cable of the interpretation or Zoom send input."),
        .init(.audioInputBack, .info, vi: "Nguồn tiếng vào đã có lại", en: "Audio input is back"),
        .init(
            .audioInputFlapping, .error, vi: "Nguồn tiếng vào chập chờn", en: "Audio input is flapping",
            actionVi: "Thay dây hay cắm thẳng vào máy; Hệ thống chờ nguồn đứng yên mới nối lại.",
            actionEn: "Replace the cable or plug it in directly; the system waits for a steady input."),

        .init(
            .inputCameraLost, .warning, vi: "Mất camera", en: "Camera lost",
            actionVi: "Kiểm dây, nguồn camera; app khác có đang dùng camera không.",
            actionEn: "Check the camera cable and power, and whether another app is using it."),
        .init(.inputCameraBack, .info, vi: "Camera đã có lại", en: "Camera is back"),
        .init(
            .inputCameraFlapping, .error, vi: "Camera chập chờn", en: "Camera is flapping",
            actionVi: "Thay dây hay bộ chuyển; nguồn giữ hình cuối cho tới khi đứng yên.",
            actionEn: "Replace the cable or adapter; the input holds its last frame until steady."),

        .init(
            .mediaUnreadable, .warning, vi: "Một tệp media không đọc được", en: "A media file could not be read",
            actionVi: "Chạy Kiểm tra trước buổi nhóm để biết tệp nào; nhập lại tệp.",
            actionEn: "Run the pre-service check to find the file; import it again."),
        .init(
            .mediaNoAudioDevice, .warning, vi: "Clip không phát vì thiết bị âm thanh đang vắng",
            en: "Clip did not play because the audio device is missing",
            actionVi: "Cắm lại bàn trộn hay chọn thiết bị âm thanh khác.",
            actionEn: "Reconnect the mixer or choose another audio device."),

        .init(
            .libDriveMissing, .error, vi: "Ổ thư viện chưa gắn hoặc đã rút",
            en: "Library drive is not mounted or was removed",
            actionVi: "Gắn lại ổ ngoài hay NAS; Hệ thống tự đọc lại khi ổ có lại.",
            actionEn: "Reconnect the external drive or NAS; the library reloads when it is back."),
        .init(.libDriveBack, .info, vi: "Ổ thư viện đã có lại", en: "Library drive is back"),
        .init(
            .libDriveFlapping, .error, vi: "Ổ thư viện chập chờn", en: "Library drive is flapping",
            actionVi: "Kiểm dây và nguồn của ổ, hay mạng tới NAS; nên chép thư viện vào ổ trong máy trước buổi.",
            actionEn: "Check the drive's cable and power, or the network to the NAS; consider a local copy."),
        .init(
            .libFileSkipped, .warning, vi: "Bỏ qua tệp hỏng khi đọc thư viện",
            en: "Skipped damaged files while reading the library",
            actionVi: "Mở Thư viện › Xử lý xung đột hay khôi phục từ bản sao lưu.",
            actionEn: "Open Library › Resolve conflicts or restore from a backup."),

        .init(
            .appNetworkLost, .warning, vi: "Mất mạng", en: "Network lost",
            actionVi: "Kiểm Wi-Fi hay dây mạng; remote web, phiên dịch tạm dừng.",
            actionEn: "Check Wi-Fi or the network cable; remote web and interpretation are paused."),
        .init(.appNetworkBack, .info, vi: "Mạng đã có lại", en: "Network is back"),
        .init(
            .appNetworkFlapping, .warning, vi: "Mạng chập chờn", en: "Network is flapping",
            actionVi: "Dùng dây mạng thay Wi-Fi nếu được.",
            actionEn: "Use a wired connection instead of Wi-Fi if possible."),

        .init(
            .remoteServerStopped, .warning, vi: "Máy chủ web nội bộ tạm dừng", en: "Local web server stopped",
            actionVi: "Remote web và trang phụ đề không vào được; Hệ thống tự mở lại.",
            actionEn: "Remote web and caption pages are unavailable; it restarts automatically."),
        .init(.remoteServerBack, .info, vi: "Máy chủ web nội bộ đã chạy lại", en: "Local web server is running again"),
        .init(
            .remoteMIDILost, .warning, vi: "Mất bàn MIDI", en: "MIDI controller lost",
            actionVi: "Kiểm dây USB của bàn MIDI.", actionEn: "Check the MIDI controller's USB cable."),
        .init(.remoteMIDIBack, .info, vi: "Bàn MIDI đã có lại", en: "MIDI controller is back"),
        .init(
            .remoteMIDIFlapping, .warning, vi: "Bàn điều khiển ngoài chập chờn", en: "Control surface is flapping",
            actionVi: "Thay dây USB hay cắm thẳng vào máy.", actionEn: "Replace the USB cable or plug it in directly."),

        .init(
            .audienceStopped, .warning, vi: "Trang hội chúng tạm dừng", en: "Audience page stopped",
            actionVi: "Kiểm ổ thư viện và mạng; trang tự chạy lại khi có lại.",
            actionEn: "Check the library drive and network; the page restarts when they are back."),

        .init(
            .zoomBridgeRestarted, .warning, vi: "Cầu nối Zoom dừng, đã chạy lại",
            en: "Zoom bridge stopped and was restarted"),
        .init(
            .zoomBridgeFlapping, .error, vi: "Cầu nối Zoom chạy lại nhiều lần", en: "Zoom bridge keeps restarting",
            actionVi: "Kiểm mạng; ra khỏi phòng Zoom rồi vào lại.",
            actionEn: "Check the network; leave and rejoin the Zoom meeting."),
        .init(
            .zoomBridgeLost, .error, vi: "Cầu nối Zoom dừng, chưa chạy lại được",
            en: "Zoom bridge stopped and has not restarted",
            actionVi: "Hệ thống đang thử chạy lại; quá lâu thì ra khỏi phòng rồi vào lại.",
            actionEn: "The system is retrying; if it takes too long, leave and rejoin the meeting."),
        .init(
            .zoomAudioStalled, .error, vi: "Phòng Zoom không nhận tiếng gửi",
            en: "Zoom meeting is not receiving sent audio",
            actionVi: "Xem micro của Oneway Studio trong Zoom; Cầu nối đang tự gắn lại micro ảo.",
            actionEn: "Check Oneway Studio's microphone in Zoom; the bridge is reattaching the virtual mic."),

        .init(
            .lightCableLost, .warning, vi: "Mất dây USB-DMX", en: "USB-DMX cable lost",
            actionVi: "Kiểm dây USB-DMX; cắm lại là đèn chạy tiếp.",
            actionEn: "Check the USB-DMX cable; plug it back to continue."),
        .init(.lightCableBack, .info, vi: "Dây USB-DMX đã có lại", en: "USB-DMX cable is back"),
        .init(
            .lightCableFlapping, .error, vi: "Dây USB-DMX chập chờn", en: "USB-DMX cable is flapping",
            actionVi: "Thay dây hay cổng USB; đèn giữ cảnh cuối cho tới khi dây đứng yên.",
            actionEn: "Replace the cable or USB port; lights hold the last look until it is steady."),

        .init(
            .nodeLost, .warning, vi: "Mất kết nối máy con", en: "Lost connection to a node machine",
            actionVi: "Kiểm mạng nội bộ và máy con.", actionEn: "Check the local network and the node machine."),
        .init(.nodeBack, .info, vi: "Máy con đã nối lại", en: "Node machine reconnected"),
        .init(
            .nodeFlapping, .warning, vi: "Kết nối máy con chập chờn", en: "Node connection is flapping",
            actionVi: "Kiểm dây mạng của máy con và bộ chuyển mạch.",
            actionEn: "Check the node's network cable and switch."),

        .init(
            .agentConnectionRefused, .warning, vi: "Kết nối Claude bị từ chối vì quá số kết nối",
            en: "Claude connection refused: too many connections",
            actionVi: "Đóng bớt phiên Claude đang nối rồi nối lại.",
            actionEn: "Close other Claude sessions, then reconnect."),
    ]

    private static let index: [EventCode: EventDefinition] = Dictionary(
        definitions.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })

    /// Nghĩa của mã; mã lạ (sổ do bản mới hơn ghi) thì `nil`.
    public static func definition(for code: EventCode) -> EventDefinition? {
        index[code]
    }

    /// Nội dung `docs/ma-su-kien.md`.
    public static func markdown() -> String {
        var lines = [
            "# Mã sự kiện",
            "",
            "Tệp này sinh từ `Packages/TrinhChieuCore/Sources/CoreModel/Diagnostics/EventCatalog.swift` bằng "
                + "`scripts/ma-su-kien.sh --sync`; đừng sửa tay. CI đỏ khi tệp lệch bảng mã (test `EventJournalTests`).",
            "",
            "Mỗi sự kiện của Sổ sự kiện (TR.9, `plans/do-ben/TR.9-chan-doan-nhat-ky-thiet-bi-chap-chon.md` mục 3) mang "
                + "một mã `<module>-<số>`. Tiền tố là mã module ở `docs/ban-do-ma.md` mục 3: tra mã ở đây để biết "
                + "chuyện gì xảy ra và nên làm gì, rồi tra module ở bản đồ mã để biết mở tệp nào.",
            "",
        ]
        let grouped = Dictionary(grouping: definitions, by: \.code.module)
        for module in LogModule.allCases {
            guard let rows = grouped[module]?.sorted(by: { $0.code < $1.code }), !rows.isEmpty else { continue }
            lines += [
                "## `\(module.rawValue)`", "", "| Mã | Mức | Chuyện gì | Nên làm gì |", "| --- | --- | --- | --- |",
            ]
            for row in rows {
                let action = row.actionVietnamese.isEmpty ? "" : row.actionVietnamese
                lines.append(
                    "| `\(row.code.rawValue)` | \(row.severity.vietnameseName) | \(row.vietnamese) | \(action) |")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
