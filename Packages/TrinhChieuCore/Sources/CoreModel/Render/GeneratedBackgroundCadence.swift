import Foundation

/// Nhịp vẽ của Nền chuyển động (`.tcbg`), tách khỏi Metal để test được trên Linux.
///
/// Lỗi cũ (Phuoc báo 23/12 "Nền chuyển động bị giựt"): bể vẽ lại tối đa 30 lần mỗi giây, đo bằng giờ gọi hàm và lấy
/// thời gian shader từ `Date()` lúc gọi rồi làm tròn về 1/30 giây. Trên LED 60 Hz, giờ gọi xê dịch vài phần nghìn giây
/// nên có lúc giữ một khung 2 nhịp, có lúc 3 nhịp, và thời gian shader có lúc nhảy 2/30 giây: chuyển động khựng không
/// đều. Ở 50 Hz còn tệ hơn. Bản sửa:
/// - thời gian shader tính theo **thời điểm khung lên màn** (`targetPresentationTimestamp` của vòng vẽ), không theo
///   giờ gọi hàm, nên mỗi khung cách nhau đúng một nhịp màn;
/// - vẽ lại mỗi nhịp màn (không kẹp 30 khung/giây), chỉ gộp khi hai đầu ra gọi sát nhau dưới `minRedrawInterval`;
/// - một bên dùng giữ nhịp (ưu tiên Màn LED, không phải bản xem trước): chỉ bên đó vẽ khung mới, các bên khác (xem
///   trước 15 khung/giây, màn nhắc) đọc lại khung của nó, nên khung trên LED không bị chen bởi khung của nhịp khác;
/// - nhiều texture xoay vòng (`slotCount`): đầu ra chỉ đọc texture đã vẽ xong, không đọc texture đang ghi dở.
public enum GeneratedBackgroundCadence {
    /// Hai lần gọi cách nhau ít hơn mức này dùng chung một khung (hai đầu ra cùng nhịp). Nhỏ hơn một nhịp 60 Hz trừ độ
    /// xê dịch, nên LED 60 Hz vẫn được vẽ mỗi nhịp; vẫn chặn được chi phí khi nhiều đầu ra lệch pha.
    public static let minRedrawInterval: Double = 0.010
    /// Số texture xoay vòng. Bể ghi trên hàng lệnh chung, đầu ra đọc trên hàng lệnh riêng: texture vừa xuất bản chỉ bị
    /// ghi đè sau `slotCount - 1` lần vẽ nữa (ít nhất ~30 ms), lâu hơn một khung đầu ra cần để đọc xong.
    public static let slotCount = 4
    /// Thời điểm khung lên màn lệch giờ hiện tại quá mức này thì coi là không hợp lệ (test, vòng vẽ gửi 0).
    public static let maxTargetLead: Double = 1

    /// Bên giữ nhịp im quá lâu (đầu ra tắt, rút màn) thì bên khác nhận nhịp.
    public static let leaderTimeout: Double = 0.1

    /// Bên đang gọi có giữ nhịp vẽ không.
    ///
    /// - Parameters:
    ///   - callerIsLeader: bên gọi chính là bên đang giữ nhịp.
    ///   - callerIsMain: bên gọi là đầu ra chính thật (Màn LED, không phải xem trước).
    ///   - leaderIsMain: bên đang giữ nhịp là đầu ra chính thật.
    ///   - leaderAge: số giây từ lần gọi cuối của bên giữ nhịp, `nil` khi chưa có ai.
    public static func holdsClock(
        callerIsLeader: Bool, callerIsMain: Bool, leaderIsMain: Bool, leaderAge: Double?
    ) -> Bool {
        if callerIsLeader { return true }
        guard let leaderAge, leaderAge <= leaderTimeout else { return true }
        return callerIsMain && !leaderIsMain
    }

    /// Số giây nền đã chạy tại thời điểm khung lên màn.
    ///
    /// - Parameters:
    ///   - startedAt: lúc nền lên màn (đồng hồ tường).
    ///   - pausedAt: vị trí tạm dừng, nếu có.
    ///   - targetHostTime: thời điểm khung lên màn, cùng hệ với `CACurrentMediaTime`.
    ///   - nowHostTime: `CACurrentMediaTime()` lúc gọi.
    ///   - now: `Date()` lúc gọi.
    public static func elapsed(
        startedAt: Date, pausedAt: Double?, targetHostTime: Double, nowHostTime: Double, now: Date
    ) -> Double {
        if let pausedAt { return pausedAt }
        let wall = now.timeIntervalSince(startedAt)
        let lead = targetHostTime - nowHostTime
        guard targetHostTime > 0, lead.isFinite, abs(lead) <= maxTargetLead else { return wall }
        return wall + lead
    }

    /// Làm tròn thời gian shader tới 1 ms: đủ mịn cho 240 Hz, và hai lần gọi cùng khung so sánh bằng nhau.
    public static func quantized(_ time: Double) -> Double {
        (time * 1_000).rounded() / 1_000
    }

    /// Có vẽ khung mới không.
    ///
    /// - Parameters:
    ///   - lastDrawHostTime: giờ (`CACurrentMediaTime`) của lần vẽ trước, `nil` khi chưa vẽ.
    ///   - specChanged: thông số nền đổi (trình sửa) thì vẽ ngay.
    ///   - timeChanged: thời gian shader khác khung đã vẽ.
    public static func shouldDraw(
        lastDrawHostTime: Double?, nowHostTime: Double, specChanged: Bool, timeChanged: Bool
    ) -> Bool {
        guard let lastDrawHostTime else { return true }
        if specChanged { return true }
        return timeChanged && nowHostTime - lastDrawHostTime >= minRedrawInterval
    }

    /// Texture kế tiếp để ghi: xoay vòng sau texture vừa ghi, không bao giờ ghi vào texture đang xuất bản.
    public static func nextSlot(lastWritten: Int?, published: Int?, count: Int = slotCount) -> Int {
        guard count > 1 else { return 0 }
        var slot = ((lastWritten ?? -1) + 1) % count
        if slot == published { slot = (slot + 1) % count }
        return slot
    }
}
