import Foundation

/// Nội dung hộp "Thêm trang web" / "Thiết lập trang web" (TH.1 PR 3, mẫu `design/web-source.html` mục 2): mọi ô đã có
/// giá trị sẵn, chỉ cần dán địa chỉ. Kiểm địa chỉ ngay theo ``WebPagePolicy`` khi gõ.
public struct WebPageDraft: Sendable, Hashable, Identifiable {
    public var id: InputSourceID
    public var isNew: Bool
    public var address: String
    public var name: String
    public var viewport: PixelSize
    public var pageZoom: Double
    public var playsSound: Bool
    public var keepAlive: Bool
    public var reloadOnAir: Bool
    public var customCSS: String
    /// Công tắc "Chỉ video" (TH.2): chỉ có tác dụng khi địa chỉ là video YouTube. Trang mới bật sẵn; trang cũ đã lưu
    /// trước TH.2 giữ như cũ (tắt).
    public var videoOnlyOn: Bool
    /// Tuỳ chọn Chỉ video (bắt đầu từ, dừng sớm, khi hết, tự phát).
    public var videoOptions: VideoOnlyOptions
    /// Phần không có ô trong hộp, giữ nguyên khi sửa (khung cắt, tần số, chỉnh hình…).
    private var base: InputSource?

    /// Hộp trống cho trang mới.
    public init(address: String = "") {
        id = InputSource.newWebPageID()
        isNew = true
        self.address = address
        name = ""
        viewport = WebPageRef.defaultViewport
        pageZoom = 1
        playsSound = true
        keepAlive = false
        reloadOnAir = false
        customCSS = ""
        videoOnlyOn = true
        videoOptions = VideoOnlyOptions(start: YouTubeLink.parse(address)?.start ?? 0)
        base = nil
    }

    /// Hộp sửa một Nguồn trang web có sẵn; `nil` khi nguồn không phải trang web.
    public init?(editing source: InputSource) {
        guard case .webPage(let page) = source.kind else { return nil }
        id = source.id
        isNew = false
        address = page.url
        name = source.name
        viewport = page.viewport
        pageZoom = page.pageZoom
        playsSound = !page.muted
        keepAlive = page.keepAlive
        reloadOnAir = page.reloadOnAir
        customCSS = page.customCSS
        videoOnlyOn = page.videoOnly != nil
        videoOptions = page.videoOnly ?? VideoOnlyOptions(start: YouTubeLink.parse(page.url)?.start ?? 0)
        base = source
    }

    /// Link YouTube nhận ra trong ô địa chỉ (hiện dải Chỉ video); `nil` khi không phải video YouTube.
    public var youTubeLink: YouTubeLink? {
        normalizedAddress.flatMap(YouTubeLink.parse)
    }

    /// Đang ở chế độ Chỉ video: ẩn Cỡ chữ trang và CSS riêng.
    public var isVideoOnly: Bool {
        videoOnlyOn && youTubeLink != nil
    }

    /// Đổi địa chỉ: lấy giây bắt đầu theo link mới (gọi khi ô địa chỉ đổi).
    public mutating func syncStartFromAddress() {
        guard let link = youTubeLink else { return }
        videoOptions.start = link.start
    }

    /// Lời báo dưới ô địa chỉ; `nil` khi địa chỉ dùng được. Ô còn trống thì chưa báo gì.
    public var addressProblem: String? {
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if case .failure(let rejection) = WebPagePolicy.evaluate(address) { return rejection.message }
        return nil
    }

    /// Địa chỉ đã chuẩn hoá (thêm `https://`…) khi dùng được.
    public var normalizedAddress: String? {
        if case .success(let url) = WebPagePolicy.evaluate(address) { return url }
        return nil
    }

    /// Cỡ khung là một trong ba cỡ chọn sẵn.
    public var usesPresetViewport: Bool {
        WebPageRef.viewportChoices.contains(viewport)
    }

    /// Nguồn để lưu; `nil` khi địa chỉ chưa dùng được. Tên để trống thì lấy tên máy chủ.
    public func source() -> InputSource? {
        guard let url = normalizedAddress else { return nil }
        let videoOnly = isVideoOnly ? videoOptions : nil
        let page = WebPageRef(
            url: url, viewport: viewport, pageZoom: pageZoom, customCSS: customCSS, muted: !playsSound,
            keepAlive: keepAlive, reloadOnAir: reloadOnAir, videoOnly: videoOnly)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? page.host : trimmed
        guard var source = base else {
            return InputSource(id: id, name: title, kind: .webPage(page))
        }
        if case .webPage(let old) = source.kind {
            // Nền trong suốt chưa có ô (bản thử PR 0: không giữ được alpha): giữ nguyên giá trị cũ.
            var kept = page
            kept.transparentBackground = old.transparentBackground
            source.kind = .webPage(kept)
        } else {
            source.kind = .webPage(page)
        }
        source.name = InputSource.cleanName(title)
        return source
    }
}
