import Foundation

/// Một Nguồn vào của **máy này**: cửa sổ, ứng dụng hay màn hình bắt được (TZ.4), luồng Zoom (TZ.6) hoặc camera (TV.1),
/// đưa lên Nền, Lớp phủ hay một vùng của Cảnh đầu ra như mọi media khác. Lưu trong cài đặt ứng dụng, không đi theo thư
/// viện sang máy khác.
public struct InputSource: Sendable, Hashable, Codable, Identifiable {
    /// Thứ được bắt.
    public enum Kind: Sendable, Hashable, Codable {
        /// Một cửa sổ, nhận lại theo ứng dụng, tiêu đề và kích thước lần cuối (``WindowMatcher``).
        case window(bundleID: String, lastTitle: String, lastSize: PixelSize?)
        /// Mọi cửa sổ của một ứng dụng.
        case application(bundleID: String)
        /// Cả một màn hình, theo định danh bền (không phải số thứ tự màn).
        case display(stableID: String)
        /// Một luồng Zoom nhận riêng qua Cầu nối (TZ.6); mã nguồn là ``InputSourceID/zoomFeed(_:)``.
        case zoomFeed(ZoomFeed)
        /// Một camera cắm vào máy (TV.1), nhận lại bằng ``CameraMatcher``; mã nguồn bắt đầu bằng `camera-`.
        case camera(CameraIdentity)
        /// Camera máy con (TM.12): camera cắm ở một máy con, máy con nén và gửi hình về máy chủ. Mã nguồn
        /// `camera-node-<8 ký tự đầu mã máy con>-<key>` (dựng ở `NodeSync`), nên vẫn là camera.
        case nodeCamera(NodeCameraRef)
        /// Một trang web chạy ngay trong Hệ thống (TH.1); mã nguồn bắt đầu bằng `web-` (``InputSource/newWebPageID()``).
        case webPage(WebPageRef)

        /// Nguồn camera (cắm ở máy này hay ở máy con): đi theo ngân sách riêng (``InputDemand/defaultCameraLimit``),
        /// không qua ScreenCaptureKit.
        public var isCamera: Bool {
            switch self {
            case .camera, .nodeCamera: true
            case .window, .application, .display, .zoomFeed, .webPage: false
            }
        }

        /// Nguồn trang web (TH.1): đi theo ngân sách riêng (``InputDemand/defaultWebPageLimit``).
        public var isWebPage: Bool {
            if case .webPage = self {
                return true
            }
            return false
        }

        /// Camera máy con (TM.12): không mở bằng `CameraCaptureSupervisor` của máy này.
        public var isNodeCamera: Bool {
            if case .nodeCamera = self {
                return true
            }
            return false
        }

        private enum CodingKeys: String, CodingKey {
            case type
            case bundleID
            case lastTitle
            case lastSize
            case stableID
            case feed
            case camera
            case nodeCamera
            case web
        }

        private enum Tag: String, Codable {
            case window
            case application
            case display
            case zoomFeed
            case camera
            case nodeCamera
            case webPage
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(Tag.self, forKey: .type) {
            case .window:
                self = .window(
                    bundleID: try container.decode(String.self, forKey: .bundleID),
                    lastTitle: try container.decodeIfPresent(String.self, forKey: .lastTitle) ?? "",
                    lastSize: try? container.decodeIfPresent(PixelSize.self, forKey: .lastSize))
            case .application:
                self = .application(bundleID: try container.decode(String.self, forKey: .bundleID))
            case .display:
                self = .display(stableID: try container.decode(String.self, forKey: .stableID))
            case .zoomFeed:
                self = .zoomFeed(try container.decode(ZoomFeed.self, forKey: .feed))
            case .camera:
                self = .camera(try container.decode(CameraIdentity.self, forKey: .camera))
            case .nodeCamera:
                self = .nodeCamera(try container.decode(NodeCameraRef.self, forKey: .nodeCamera))
            case .webPage:
                self = .webPage(try container.decode(WebPageRef.self, forKey: .web))
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .window(let bundleID, let lastTitle, let lastSize):
                try container.encode(Tag.window, forKey: .type)
                try container.encode(bundleID, forKey: .bundleID)
                try container.encode(lastTitle, forKey: .lastTitle)
                try container.encodeIfPresent(lastSize, forKey: .lastSize)
            case .application(let bundleID):
                try container.encode(Tag.application, forKey: .type)
                try container.encode(bundleID, forKey: .bundleID)
            case .display(let stableID):
                try container.encode(Tag.display, forKey: .type)
                try container.encode(stableID, forKey: .stableID)
            case .zoomFeed(let feed):
                try container.encode(Tag.zoomFeed, forKey: .type)
                try container.encode(feed, forKey: .feed)
            case .camera(let identity):
                try container.encode(Tag.camera, forKey: .type)
                try container.encode(identity, forKey: .camera)
            case .nodeCamera(let ref):
                try container.encode(Tag.nodeCamera, forKey: .type)
                try container.encode(ref, forKey: .nodeCamera)
            case .webPage(let page):
                try container.encode(Tag.webPage, forKey: .type)
                try container.encode(page, forKey: .web)
            }
        }
    }

    /// Tần số chụp nhận được; giá trị khác về ``defaultFrameRate``.
    public static let frameRates: Set<Int> = [15, 30, 60]
    public static let defaultFrameRate = 30
    /// Tên dài hơn thì cắt bớt.
    public static let maxNameLength = 80

    public var id: InputSourceID
    public var name: String
    public var kind: Kind
    /// Vùng cắt trên hình nguồn, toạ độ chuẩn hoá 0...1.
    public var crop: UnitRect
    /// 15, 30 hoặc 60 khung mỗi giây.
    public var frameRate: Int
    /// Hiện con trỏ chuột trong hình bắt được. Mặc định ẩn.
    public var showsCursor: Bool
    /// Camera: định dạng xin thiết bị; `nil` là tự chọn (``CameraFormatPicker``). Nguồn khác luôn `nil`.
    public var cameraFormat: CameraFormat?
    /// Camera: lật gương ngang. Mặc định tắt. Nguồn khác bỏ qua.
    public var mirrored: Bool
    /// Chỉnh hình nguồn (N3a, mọi loại nguồn): sáng, tương phản, bão hoà, cân trắng, xoay 180. `nil` hoặc
    /// ``SourceAdjust/none`` là không chỉnh, không ghi ra tệp.
    public var adjust: SourceAdjust?
    /// Camera: "Luôn sẵn sàng" (TV.1 PR 2b): chạy suốt khi Hệ thống mở, để bấm là lên ngay khung đầu. Mặc định bật,
    /// thiếu trong tệp cũ cũng coi là bật. Nguồn khác luôn `false`.
    public var keepWarm: Bool
    /// Camera: "Tách nền" của camera này trên máy này (TV.5). Mặc định tắt: mọi vùng xin tách vẽ nguyên khung. Nguồn
    /// khác luôn `false`.
    public var allowsCutout: Bool
    /// Camera: mức tách nền cao nhất được dùng (TV.5). Mặc định ``CutoutQuality/balanced``.
    public var cutoutQuality: CutoutQuality
    /// Camera: "Trễ tiếng" (TV.3b), mili giây trong ``audioDelayRange``. Hình camera tới chậm hơn tiếng đi thẳng từ bàn
    /// trộn, nên tiếng gửi Zoom lùi lại chừng này khi camera đang chạy (``sendAudioDelay(of:running:)``). Mặc định 0,
    /// chỉ ghi ra tệp khi khác 0. Nguồn khác luôn 0.
    public var audioDelayMilliseconds: Int
    /// Khoá màu (TV.7, mọi loại nguồn). `nil` là không khoá, không ghi ra tệp.
    public var chromaKey: ChromaKey?

    /// Cách tách nền đang dùng: Khoá màu bật thì `.chroma`, không thì Tách người (camera cho phép) thì `.person`.
    public var matteMode: MatteMode {
        if chromaKey?.enabled == true { return .chroma }
        return allowsCutout ? .person : .none
    }

    /// Biên của ``audioDelayMilliseconds`` (khớp ``AudioDelayLine/maxDelayLimit``).
    public static let audioDelayRange = 0...400

    public init(
        id: InputSourceID = InputSource.newID(), name: String, kind: Kind, crop: UnitRect = .full,
        frameRate: Int = InputSource.defaultFrameRate, showsCursor: Bool = false, cameraFormat: CameraFormat? = nil,
        mirrored: Bool = false, keepWarm: Bool = true, allowsCutout: Bool = false,
        cutoutQuality: CutoutQuality = .balanced, adjust: SourceAdjust? = nil, audioDelayMilliseconds: Int = 0,
        chromaKey: ChromaKey? = nil
    ) {
        self.id = id
        self.name = Self.cleanName(name)
        self.kind = kind
        self.crop = crop.clamped
        self.frameRate = Self.frameRates.contains(frameRate) ? frameRate : Self.defaultFrameRate
        self.showsCursor = showsCursor
        let isCamera = kind.isCamera
        self.cameraFormat = isCamera ? cameraFormat.flatMap { $0.isValid ? $0 : nil } : nil
        self.mirrored = isCamera && mirrored
        let cleaned = adjust?.clamped()
        self.adjust = cleaned?.isNone == false ? cleaned : nil
        self.keepWarm = isCamera && keepWarm
        self.allowsCutout = isCamera && allowsCutout
        self.cutoutQuality = isCamera ? cutoutQuality : .balanced
        self.audioDelayMilliseconds =
            isCamera
            ? min(max(audioDelayMilliseconds, Self.audioDelayRange.lowerBound), Self.audioDelayRange.upperBound) : 0
        self.chromaKey = chromaKey
    }

    /// Trễ tiếng gửi Zoom (mili giây): lớn nhất trong các camera đang chạy. Lấy theo camera đang chạy chứ không theo
    /// cảnh đang gửi, để đổi qua lại giữa cảnh trang chiếu và cảnh camera không làm tiếng nhảy giữa câu.
    public static func sendAudioDelay(of sources: [InputSource], running: Set<InputSourceID>) -> Int {
        sources.lazy.filter { $0.kind.isCamera && running.contains($0.id) }.map(\.audioDelayMilliseconds).max() ?? 0
    }

    /// Trễ tiếng gửi Zoom khi tính cả clip (Phuoc chọn "Chỉnh riêng" 2026-12-30): tiếng clip đi chung đường Wing với
    /// micro, còn hình clip gửi Zoom không trễ, nên lúc clip có tiếng đang phát thì bỏ trễ camera để tiếng clip khớp
    /// hình; clip dừng, hết hay tắt tiếng thì trễ lại theo camera.
    public static func sendAudioDelay(
        of sources: [InputSource], running: Set<InputSourceID>, clipAudioPlaying: Bool
    ) -> Int {
        clipAudioPlaying ? 0 : sendAudioDelay(of: sources, running: running)
    }

    /// Mã cho nguồn mới: `capture-<uuid>`. Nguồn Zoom giữ mã ``InputSourceID/zoomWindow``.
    public static func newID() -> InputSourceID {
        InputSourceID("capture-" + UUID().uuidString.lowercased())
    }

    /// Mã cho camera mới: `camera-<uuid>` (tiền tố để ``InputSourceID/isCamera`` nhận ra).
    public static func newCameraID() -> InputSourceID {
        InputSourceID("camera-" + UUID().uuidString.lowercased())
    }

    /// Mã cho Nguồn trang web mới: `web-<uuid>` (tiền tố để ``InputSourceID/isWebPage`` nhận ra).
    public static func newWebPageID() -> InputSourceID {
        InputSourceID("web-" + UUID().uuidString.lowercased())
    }

    /// Tham chiếu đưa vào cảnh (`LayerState.input`, vùng của Cảnh đầu ra).
    public var ref: InputRef {
        InputRef(id: id, crop: crop)
    }

    /// Nguồn mang hình phần mềm họp: chụp cửa sổ hay cả ứng dụng Zoom, Teams, Webex… (mã gói trong
    /// ``MeetingLoad/meetingBundleIDs``). Hình gửi Zoom luôn bỏ nguồn này, kể cả khi bật "Gửi cả nguồn vào lên Zoom",
    /// để hình Zoom không quay vòng lại Zoom. Bắt cả màn hình thì không biết được trên màn có cửa sổ họp hay không.
    public var showsMeetingApp: Bool {
        switch kind {
        case .window(let bundleID, _, _), .application(let bundleID):
            MeetingLoad.meetingBundleIDs.contains(bundleID)
        case .webPage(let page):
            // Trang Zoom trên web (zoom.us) mang hình họp như app Zoom.
            WebPagePolicy.isMeeting(page.url)
        case .display, .zoomFeed, .camera, .nodeCamera:
            false
        }
    }

    /// Bắt cả màn hình: mọi thứ trên màn đó lên màn chiếu, kể cả thông báo. Giao diện gắn nhãn cảnh báo.
    public var exposesWholeDisplay: Bool {
        if case .display = kind {
            return true
        }
        return false
    }

    /// Tên hiện được: bỏ ký tự điều khiển và khoảng trắng đầu cuối, cắt ở ``maxNameLength`` ký tự. Công khai để tên
    /// camera máy con gửi lên (TM.12) được làm sạch cùng một luật.
    public static func cleanName(_ name: String) -> String {
        let visible = String(String.UnicodeScalarView(name.unicodeScalars.filter { !$0.properties.isControlLike }))
        let trimmed = visible.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maxNameLength))
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case crop
        case frameRate
        case showsCursor
        case cameraFormat
        case mirrored
        case adjust
        case keepWarm
        case allowsCutout
        case cutoutQuality
        case audioDelayMilliseconds
        case chromaKey
    }

    /// Giải mã khoan dung: chỉ `id` và `kind` bắt buộc; tần số lạ về 30, vùng cắt hỏng về toàn hình, định dạng camera
    /// hỏng về tự chọn, phép chỉnh hình hỏng về không chỉnh.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(InputSourceID.self, forKey: .id),
            name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
            kind: try container.decode(Kind.self, forKey: .kind),
            crop: (try? container.decodeIfPresent(UnitRect.self, forKey: .crop)) ?? .full,
            frameRate: (try? container.decodeIfPresent(Int.self, forKey: .frameRate)) ?? Self.defaultFrameRate,
            showsCursor: (try? container.decodeIfPresent(Bool.self, forKey: .showsCursor)) ?? false,
            cameraFormat: (try? container.decodeIfPresent(CameraFormat.self, forKey: .cameraFormat)) ?? nil,
            mirrored: (try? container.decodeIfPresent(Bool.self, forKey: .mirrored)) ?? false,
            keepWarm: (try? container.decodeIfPresent(Bool.self, forKey: .keepWarm)) ?? true,
            allowsCutout: (try? container.decodeIfPresent(Bool.self, forKey: .allowsCutout)) ?? false,
            cutoutQuality: (try? container.decodeIfPresent(CutoutQuality.self, forKey: .cutoutQuality)) ?? .balanced,
            adjust: (try? container.decodeIfPresent(SourceAdjust.self, forKey: .adjust)) ?? nil,
            audioDelayMilliseconds: (try? container.decodeIfPresent(Int.self, forKey: .audioDelayMilliseconds)) ?? 0,
            chromaKey: (try? container.decodeIfPresent(ChromaKey.self, forKey: .chromaKey)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encode(crop, forKey: .crop)
        try container.encode(frameRate, forKey: .frameRate)
        try container.encode(showsCursor, forKey: .showsCursor)
        if kind.isCamera {
            try container.encodeIfPresent(cameraFormat, forKey: .cameraFormat)
            try container.encode(mirrored, forKey: .mirrored)
            try container.encode(keepWarm, forKey: .keepWarm)
            // Chỉ ghi khi khác mặc định (TV.5), để cài đặt cũ ghi lại không đổi.
            if allowsCutout {
                try container.encode(allowsCutout, forKey: .allowsCutout)
            }
            if cutoutQuality != .balanced {
                try container.encode(cutoutQuality, forKey: .cutoutQuality)
            }
            if audioDelayMilliseconds != 0 {
                try container.encode(audioDelayMilliseconds, forKey: .audioDelayMilliseconds)
            }
        }
        if let adjust, !adjust.isNone {
            try container.encode(adjust, forKey: .adjust)
        }
        try container.encodeIfPresent(chromaKey, forKey: .chromaKey)
    }
}

/// Camera cắm ở một máy con (TM.12, ``InputSource/Kind/nodeCamera(_:)``): mã máy con (chuỗi UUID) và `key` bền của
/// thiết bị trên máy con (16 ký tự hex đầu của SHA-256 mã thiết bị macOS; không gửi mã thô). Giải mã khắt khe: thiếu
/// hay hỏng thì nguồn đó bị bỏ khi đọc danh sách (``InputSourceList`` khoan dung từng nguồn).
public struct NodeCameraRef: Sendable, Hashable, Codable {
    /// Độ dài tối đa của mỗi trường.
    public static let maxLength = 64

    public var nodeID: String
    public var key: String

    public init(nodeID: String, key: String) {
        self.nodeID = nodeID
        self.key = key
    }

    private enum CodingKeys: String, CodingKey {
        case nodeID
        case key
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let nodeID = try container.decode(String.self, forKey: .nodeID)
        let key = try container.decode(String.self, forKey: .key)
        guard Self.isClean(nodeID), Self.isClean(key) else {
            throw DecodingError.dataCorruptedError(
                forKey: .key, in: container, debugDescription: "nodeID, key rỗng hay có ký tự lạ")
        }
        self.init(nodeID: nodeID, key: key)
    }

    /// Không rỗng, không quá ``maxLength``, chỉ chữ số, chữ cái ASCII và `-`.
    public static func isClean(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.count <= maxLength
            && text.unicodeScalars.allSatisfy { scalar in
                ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
                    || scalar == "-"
            }
    }
}

/// Mức tách nền cao nhất của một camera (TV.5). Không có mức "chính xác": số đo trên M1 Pro (56 ms) không kịp 30 khung.
public enum CutoutQuality: String, Sendable, Hashable, Codable, CaseIterable {
    /// Mặc định: khoảng 20 ms, mặt nạ 512 × 384 trên M1 Pro.
    case balanced
    /// Máy yếu: 10 đến 15 ms, mặt nạ 256 × 192.
    case fast
}

extension Unicode.Scalar.Properties {
    /// Ký tự điều khiển (C0, C1) và ký tự định dạng vô hình như đảo chiều chữ: không cho vào tên.
    fileprivate var isControlLike: Bool {
        generalCategory == .control || generalCategory == .format
    }
}

/// Danh sách Nguồn vào của máy (TZ.4, TV.1), lưu trong cài đặt ứng dụng. Mã không trùng, tối đa ``maxSources``.
public struct InputSourceList: Sendable, Hashable, Codable {
    public static let maxSources = 12

    public private(set) var sources: [InputSource]
    /// Camera được đánh dấu là "Camera chính" (bí danh ``InputSourceID/mainCamera``). Có thể trỏ tới camera đã xoá:
    /// ``resolved(_:)`` khi đó lấy camera đầu tiên.
    public var mainCameraID: InputSourceID?

    public init(sources: [InputSource] = [], mainCameraID: InputSourceID? = nil) {
        var seen: Set<InputSourceID> = []
        self.sources = Array(sources.filter { seen.insert($0.id).inserted }.prefix(Self.maxSources))
        self.mainCameraID = mainCameraID
    }

    public subscript(id: InputSourceID) -> InputSource? {
        sources.first { $0.id == id }
    }

    /// Các nguồn camera, theo thứ tự danh sách.
    public var cameras: [InputSource] {
        sources.filter { $0.kind.isCamera }
    }

    /// Mã các camera "Luôn sẵn sàng", theo thứ tự danh sách (camera chính lên đầu).
    public var keepWarmCameras: [InputSourceID] {
        let warm = cameras.filter(\.keepWarm).map(\.id)
        guard let main = resolved(.mainCamera), let index = warm.firstIndex(of: main) else { return warm }
        var ordered = warm
        ordered.remove(at: index)
        ordered.insert(main, at: 0)
        return ordered
    }

    /// Mã các Nguồn trang web chạy sẵn (TH.1 "Luôn chạy sẵn", TH.2 Chỉ video: ``WebPageRef/runsAhead``), theo thứ tự danh sách.
    public var keepAliveWebPages: [InputSourceID] {
        sources.compactMap { source in
            if case .webPage(let page) = source.kind, page.runsAhead { return source.id }
            return nil
        }
    }

    /// Mã thật của nguồn `id`. ``InputSourceID/mainCamera``: camera chính nếu còn, không thì camera đầu tiên, không có
    /// camera thì `nil`. Mã khác: chính nó nếu có trong danh sách, không thì `nil`.
    public func resolved(_ id: InputSourceID) -> InputSourceID? {
        if id == .mainCamera {
            let cameras = self.cameras
            if let main = mainCameraID, cameras.contains(where: { $0.id == main }) {
                return main
            }
            return cameras.first?.id
        }
        return self[id] == nil ? nil : id
    }

    /// Tham chiếu của nguồn `id` cho `ShowContentProvider.inputRef(for:)`, đã đổi bí danh ra mã thật (để hub khung
    /// tìm được hình). `nil`: máy này không có nguồn đó.
    /// Camera `id` (mã thật hay bí danh) được phép tách nền trên máy này (TV.5).
    public func allowsCutout(_ id: InputSourceID) -> Bool {
        resolved(id).flatMap { self[$0] }.map { $0.kind.isCamera && $0.matteMode == .person } ?? false
    }

    public func inputRef(for id: InputSourceID) -> InputRef? {
        resolved(id).flatMap { self[$0]?.ref }
    }

    /// Thêm nguồn mới vào cuối hoặc thay nguồn cùng mã tại chỗ. `false`: đã đủ ``maxSources`` nguồn, không thêm.
    @discardableResult
    public mutating func upsert(_ source: InputSource) -> Bool {
        if let index = sources.firstIndex(where: { $0.id == source.id }) {
            sources[index] = source
            return true
        }
        guard sources.count < Self.maxSources else {
            return false
        }
        sources.append(source)
        return true
    }

    /// Bỏ nguồn `id`. `false`: không có nguồn đó.
    @discardableResult
    public mutating func remove(_ id: InputSourceID) -> Bool {
        guard let index = sources.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sources.remove(at: index)
        if mainCameraID == id {
            mainCameraID = nil
        }
        return true
    }

    /// Đổi tên nguồn `id` (tên được làm sạch như khi tạo). `false`: không có nguồn đó.
    @discardableResult
    public mutating func rename(_ id: InputSourceID, to name: String) -> Bool {
        guard let index = sources.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sources[index].name = InputSource.cleanName(name)
        return true
    }

    private enum CodingKeys: String, CodingKey {
        case sources
        case mainCamera
    }

    private struct Lossy: Decodable {
        var value: InputSource?

        init(from decoder: any Decoder) throws {
            value = try? InputSource(from: decoder)
        }
    }

    /// Nguồn hỏng hoặc loại lạ (bản sau thêm) thì bỏ, phần còn lại vẫn đọc; mã trùng giữ nguồn đầu.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([Lossy].self, forKey: .sources) ?? []
        self.init(
            sources: raw.compactMap(\.value),
            mainCameraID: (try? container.decodeIfPresent(InputSourceID.self, forKey: .mainCamera)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sources, forKey: .sources)
        try container.encodeIfPresent(mainCameraID, forKey: .mainCamera)
    }
}
