import Foundation

/// Một cửa sổ đang có trên máy, do lớp bắt hình (ScreenCaptureKit trên Mac) liệt kê.
public struct WindowCandidate: Sendable, Hashable {
    public var bundleID: String
    public var title: String
    public var size: PixelSize
    /// `false`: cửa sổ thu nhỏ hoặc ở Space khác, chưa bắt được hình.
    public var isOnScreen: Bool

    public init(bundleID: String, title: String, size: PixelSize, isOnScreen: Bool) {
        self.bundleID = bundleID
        self.title = title
        self.size = size
        self.isOnScreen = isOnScreen
    }

    var area: Double {
        let width = size.width.isFinite ? max(0, size.width) : 0
        let height = size.height.isFinite ? max(0, size.height) : 0
        return width * height
    }
}

/// Nhận lại đúng cửa sổ của một Nguồn bắt hình sau khi ứng dụng kia đóng mở (TZ.4). Hàm thuần, tất định.
public enum WindowMatcher {
    /// Cửa sổ nên bắt cho `kind` lúc này; `nil`: nguồn ở trạng thái "chờ cửa sổ", tự nối khi cửa sổ xuất hiện.
    ///
    /// - Cửa sổ: cùng ứng dụng và đúng tiêu đề lần cuối, đang hiện; nhiều cửa sổ cùng tiêu đề thì cái có kích thước
    ///   gần kích thước lần cuối nhất. Cửa sổ đúng tiêu đề đang thu nhỏ: chờ nó hiện lại, không bắt nhầm cửa sổ khác.
    ///   Không còn cửa sổ đúng tiêu đề (trang đổi tên): cửa sổ lớn nhất đang hiện của ứng dụng đó.
    /// - Ứng dụng: cửa sổ lớn nhất đang hiện của nó, để biết ứng dụng đã sẵn sàng.
    /// - Màn hình, luồng Zoom, camera: luôn `nil` (không bắt theo cửa sổ).
    public static func bestMatch(for kind: InputSource.Kind, among candidates: [WindowCandidate]) -> WindowCandidate? {
        switch kind {
        case .window(let bundleID, let lastTitle, let lastSize):
            guard !bundleID.isEmpty else {
                return nil
            }
            let ofApp = candidates.enumerated().filter { $0.element.bundleID == bundleID }
            let sameTitle = ofApp.filter { $0.element.title == lastTitle }
            let visibleSameTitle = sameTitle.filter { $0.element.isOnScreen }
            if !visibleSameTitle.isEmpty {
                return closest(visibleSameTitle, to: lastSize)
            }
            guard sameTitle.isEmpty else {
                return nil
            }
            return largest(ofApp.filter { $0.element.isOnScreen })
        case .application(let bundleID):
            guard !bundleID.isEmpty else {
                return nil
            }
            return largest(candidates.enumerated().filter { $0.element.bundleID == bundleID && $0.element.isOnScreen })
        case .display, .zoomFeed, .camera, .nodeCamera, .webPage:
            return nil
        }
    }

    private typealias Indexed = (offset: Int, element: WindowCandidate)

    /// Lớn nhất; bằng nhau thì cái đứng trước trong danh sách.
    private static func largest(_ items: [Indexed]) -> WindowCandidate? {
        items.min { lhs, rhs in
            if lhs.element.area != rhs.element.area {
                return lhs.element.area > rhs.element.area
            }
            return lhs.offset < rhs.offset
        }?.element
    }

    /// Gần kích thước lần cuối nhất; không biết kích thước thì lớn nhất.
    private static func closest(_ items: [Indexed], to size: PixelSize?) -> WindowCandidate? {
        guard let size, size.width.isFinite, size.height.isFinite else {
            return largest(items)
        }
        func distance(_ candidate: WindowCandidate) -> Double {
            let value = abs(candidate.size.width - size.width) + abs(candidate.size.height - size.height)
            return value.isFinite ? value : .greatestFiniteMagnitude
        }
        return items.min { lhs, rhs in
            let left = distance(lhs.element)
            let right = distance(rhs.element)
            if left != right {
                return left < right
            }
            if lhs.element.area != rhs.element.area {
                return lhs.element.area > rhs.element.area
            }
            return lhs.offset < rhs.offset
        }?.element
    }
}

/// Nguồn vào nào cần chạy lúc này (TZ.4, TV.1): chỉ nguồn có mặt trong một cảnh, tối đa `limit` nguồn bắt hình và
/// `cameraLimit` camera cùng lúc (hai ngân sách riêng).
public enum InputDemand {
    /// Số luồng chụp cùng lúc mặc định: mỗi luồng tốn GPU và WindowServer.
    public static let defaultLimit = 2
    /// Số camera chạy cùng lúc mặc định: mỗi camera 1080p là một luồng giải nén và một lần chép lên GPU.
    public static let defaultCameraLimit = 2
    /// Số Nguồn trang web chạy cùng lúc mặc định (TH.1 giả định 1): mỗi trang là một tiến trình WebKit.
    public static let defaultWebPageLimit = 2

    /// Thứ tự ưu tiên: cảnh đầu ra chính, rồi Cửa sổ phát, rồi cảnh của bản ghi, rồi xem trước; trong một cảnh theo
    /// thứ tự lớp và mục. `active` là các nguồn được chạy, `denied` là nguồn cần mà vượt giới hạn của ngân sách nó
    /// (giao diện báo "Đang dùng hết"). Mã bắt đầu bằng `camera-` đi ngân sách camera; bí danh Camera chính đã được
    /// `inputRef(for:)` đổi ra mã thật khi dựng cảnh.
    public static func required(
        program: RenderScene?, broadcast: RenderScene?, preview: RenderScene?, recording: RenderScene? = nil,
        limit: Int = defaultLimit, cameraLimit: Int = defaultCameraLimit, webPageLimit: Int = defaultWebPageLimit
    ) -> (active: [InputSourceID], denied: [InputSourceID]) {
        var ordered: [InputSourceID] = []
        var seen: Set<InputSourceID> = []
        for scene in [program, broadcast, recording, preview] {
            for id in inputs(in: scene) where seen.insert(id).inserted {
                ordered.append(id)
            }
        }
        var active: [InputSourceID] = []
        var denied: [InputSourceID] = []
        var captures = 0
        var cameras = 0
        var webPages = 0
        for id in ordered {
            if id.isWebPage {
                if webPages < max(0, webPageLimit) {
                    webPages += 1
                    active.append(id)
                } else {
                    denied.append(id)
                }
            } else if id.isCamera {
                if cameras < max(0, cameraLimit) {
                    cameras += 1
                    active.append(id)
                } else {
                    denied.append(id)
                }
            } else if captures < max(0, limit) {
                captures += 1
                active.append(id)
            } else {
                denied.append(id)
            }
        }
        return (active, denied)
    }

    /// Camera được chạy (TV.1 PR 2b): camera trong cảnh trước (thứ tự ưu tiên của cảnh), rồi camera "Luôn sẵn sàng"
    /// lấp chỗ còn trống của ngân sách. `denied`: camera trong cảnh vượt ngân sách (camera giữ ấm không được chỗ thì chỉ
    /// đơn giản là không chạy, không báo).
    public static func cameras(
        inScenes: [InputSourceID], keepWarm: [InputSourceID], limit: Int = defaultCameraLimit
    ) -> (active: [InputSourceID], denied: [InputSourceID]) {
        let budget = max(0, limit)
        var active: [InputSourceID] = []
        var denied: [InputSourceID] = []
        var seen: Set<InputSourceID> = []
        for id in inScenes where seen.insert(id).inserted {
            if active.count < budget {
                active.append(id)
            } else {
                denied.append(id)
            }
        }
        for id in keepWarm where active.count < budget && seen.insert(id).inserted {
            active.append(id)
        }
        return (active, denied)
    }

    /// Nguồn trang web được chạy (TH.1 mục 5): trang trong cảnh trước, rồi trang "Luôn chạy sẵn" lấp chỗ trống của
    /// ngân sách. Cùng luật với ``cameras(inScenes:keepWarm:limit:)``. `waiting`: trang chạy sẵn không còn chỗ (chưa
    /// trong cảnh nên không bị từ chối), để thẻ nguồn báo rõ thay vì lặng lẽ chờ tới lúc lên màn (TH.2: video chưa mồi
    /// thì lên màn là LED đen).
    public static func webPages(
        inScenes: [InputSourceID], keepAlive: [InputSourceID], limit: Int = defaultWebPageLimit
    ) -> (active: [InputSourceID], denied: [InputSourceID], waiting: [InputSourceID]) {
        let result = cameras(inScenes: inScenes, keepWarm: keepAlive, limit: limit)
        let placed = Set(result.active).union(result.denied)
        var seen: Set<InputSourceID> = []
        let waiting = keepAlive.filter { !placed.contains($0) && seen.insert($0).inserted }
        return (result.active, result.denied, waiting)
    }

    /// Mã thật các camera đang được xin tách nền (TV.5) ở ít nhất một cảnh: bộ tách người chỉ chạy cho các mã này;
    /// không cảnh nào xin thì rỗng, tải về 0. Bí danh Camera chính đã được `inputRef(for:)` đổi ra mã thật khi dựng cảnh.
    public static func cutouts(in scenes: [RenderScene]) -> Set<InputSourceID> {
        var result: Set<InputSourceID> = []
        for scene in scenes {
            for layer in scene.layers {
                for case .input(let ref, _, _) in layer.items where ref.cutout != nil {
                    result.insert(ref.id)
                }
            }
        }
        return result
    }

    /// Mã các nguồn vào trong cảnh, theo thứ tự gặp.
    public static func inputs(in scene: RenderScene?) -> [InputSourceID] {
        guard let scene else {
            return []
        }
        var result: [InputSourceID] = []
        for layer in scene.layers {
            for case .input(let ref, _, _) in layer.items {
                result.append(ref.id)
            }
        }
        return result
    }
}
